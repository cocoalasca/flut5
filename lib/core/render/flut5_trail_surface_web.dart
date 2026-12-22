import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart' show kIsWasm;

import 'flut5_picture_keeper.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_trail_shaders.dart';
import 'flut5_trail_surface.dart';

/// The page's surface, made when the first trail needs one.
_WebGlSurface? _surface;
bool _hasSurface = true;

Flut5TrailSurface? claimSurface() {
  if (!_hasSurface) return null;
  final surface = _surface ??= _WebGlSurface.open();
  if (surface == null || surface.isBroken) {
    _hasSurface = false;
    return null;
  }
  return surface._claim() ? surface : null;
}

/// A [Flut5TrailSurface] in a WebGL 2 context on a canvas of its own.
class _WebGlSurface._(final _Canvas _canvas, final _Gl _gl)
    implements Flut5TrailSurface {
  this {
    _hasFloats =
        _gl.getExtension('EXT_color_buffer_float') != null ||
        _gl.getExtension('EXT_color_buffer_half_float') != null;
    longestSide =
        (_gl.getParameter(_Gl.MAX_TEXTURE_SIZE) as JSNumber).toDartInt;
    _gl
      ..disable(_Gl.DITHER)
      ..pixelStorei(_Gl.UNPACK_ALIGNMENT, 1)
      ..bindFramebuffer(_Gl.FRAMEBUFFER, _target)
      ..bindTexture(_Gl.TEXTURE_2D, _trail);
    _setUpTexture(_Gl.NEAREST);
    unawaited(_proveItself());
  }

  static _WebGlSurface? open() {
    try {
      final canvas = _Canvas(_proofSize, _proofSize);
      final gl = canvas.getContext(
        'webgl2',
        _GlOptions(
          alpha: true,
          premultipliedAlpha: true,
          antialias: false,
          depth: false,
          stencil: false,
          // Flutter reads the canvas when it draws, which may be later.
          preserveDrawingBuffer: true,
          failIfMajorPerformanceCaveat: true,
        ),
      );
      return gl == null ? null : _WebGlSurface._(canvas, gl);
    } catch (_) {
      return null;
    }
  }

  @override
  late final int longestSide;

  /// Whether a texture to draw on can have 16 bits per channel.
  late final bool _hasFloats;

  bool _isClaimed = false;
  bool _claim() {
    if (_isClaimed) return false;
    return _isClaimed = true;
  }

  @override
  bool get isReady => _hasProof && !isBroken;
  bool _hasProof = false;

  @override
  bool get isBroken => _isBroken || (_isBroken = _gl.isContextLost());
  bool _isBroken = false;

  // ── Programs ──────────────────────────────────────────────────────────

  late final _Program _fill = _Program(
    _gl,
    Flut5TrailShaders.everywhere,
    Flut5TrailShaders.fill,
  );
  late final _Program _copy = _Program(
    _gl,
    Flut5TrailShaders.everywhere,
    Flut5TrailShaders.copy,
  );
  late final _Program _picture = _Program(
    _gl,
    Flut5TrailShaders.everywhere,
    Flut5TrailShaders.picture,
  );
  late final _Program _shapes = _Program(
    _gl,
    Flut5TrailShaders.corners,
    Flut5TrailShaders.shapes,
  );
  late final _Program _shapesAndSprites = _makeSpriteProgram();
  late final _Program _run = _Program(
    _gl,
    Flut5TrailShaders.run,
    Flut5TrailShaders.runPixels,
  );

  _Program _makeSpriteProgram() {
    final program = _Program(
      _gl,
      Flut5TrailShaders.corners,
      Flut5TrailShaders.shapesAndSprites,
    );
    program.use();
    for (var i = 0; i < 12; i++) {
      _gl.uniform1i(program.placeOf('u_images[$i]'), i);
    }
    return program;
  }

  // ── The trail ─────────────────────────────────────────────────────────

  int _width = 0;
  int _height = 0;
  late final _Texture _trail = _gl.createTexture();
  late final _Framebuffer _target = _gl.createFramebuffer();
  late final _VertexArray _noCorners = _gl.createVertexArray();

  @override
  void resize(int width, int height) {
    if (width != _width || height != _height) {
      _width = width;
      _height = height;
      _canvas
        ..width = width
        ..height = height;
      _dropPictures();
      _gl
        ..activeTexture(_Gl.TEXTURE0)
        ..bindTexture(_Gl.TEXTURE_2D, _trail)
        ..texImage2D(
          _Gl.TEXTURE_2D,
          0,
          _hasFloats ? _Gl.RGBA16F : _Gl.RGBA8,
          width,
          height,
          0,
          _Gl.RGBA,
          _hasFloats ? _Gl.HALF_FLOAT : _Gl.UNSIGNED_BYTE,
          null,
        )
        ..bindFramebuffer(_Gl.FRAMEBUFFER, _target)
        ..framebufferTexture2D(
          _Gl.FRAMEBUFFER,
          _Gl.COLOR_ATTACHMENT0,
          _Gl.TEXTURE_2D,
          _trail,
          0,
        );
      if (_gl.checkFramebufferStatus(_Gl.FRAMEBUFFER) !=
          _Gl.FRAMEBUFFER_COMPLETE) {
        _isBroken = true;
      }
    }
    clear();
  }

  @override
  void clear() {
    _gl
      ..bindFramebuffer(_Gl.FRAMEBUFFER, _target)
      ..clearColor(0, 0, 0, 0)
      ..clear(_Gl.COLOR_BUFFER_BIT);
  }

  @override
  void drawPicture(Uint8List rgba, int width, int height) {
    final texture = _gl.createTexture();
    _gl
      ..activeTexture(_Gl.TEXTURE0)
      ..bindTexture(_Gl.TEXTURE_2D, texture);
    _uploadPixels(rgba, width, height);
    _setUpTexture(
      width == _width && height == _height ? _Gl.NEAREST : _Gl.LINEAR,
    );
    _startDrawing();
    _picture.use();
    _gl
      ..disable(_Gl.BLEND)
      ..bindVertexArray(_noCorners)
      ..uniform2f(
        _picture.placeOf('u_pixels'),
        _width.toDouble(),
        _height.toDouble(),
      )
      ..drawArrays(_Gl.TRIANGLES, 0, 3)
      ..deleteTexture(texture);
  }

  // ── Images ────────────────────────────────────────────────────────────

  final Map<ui.Image, _KeptImage> _images = Map.identity();

  @override
  void addImage(ui.Image image, Uint8List rgba) {
    if (_images.containsKey(image)) return;
    final texture = _gl.createTexture();
    _gl
      ..activeTexture(_Gl.TEXTURE0)
      ..bindTexture(_Gl.TEXTURE_2D, texture);
    _uploadPixels(rgba, image.width, image.height);
    _setUpTexture(_Gl.LINEAR);
    _images[image] = _KeptImage(texture);
  }

  @override
  void removeImage(ui.Image image) {
    final kept = _images.remove(image);
    if (kept != null) _gl.deleteTexture(kept.texture);
  }

  /// Fills the texture that is bound.
  void _uploadPixels(Uint8List rgba, int width, int height) => _gl.texImage2D(
    _Gl.TEXTURE_2D,
    0,
    _Gl.RGBA8,
    width,
    height,
    0,
    _Gl.RGBA,
    _Gl.UNSIGNED_BYTE,
    rgba.toJS,
  );

  void _setUpTexture(int filter) {
    for (final (name, value) in [
      (_Gl.TEXTURE_MIN_FILTER, filter),
      (_Gl.TEXTURE_MAG_FILTER, filter),
      (_Gl.TEXTURE_WRAP_S, _Gl.CLAMP_TO_EDGE),
      (_Gl.TEXTURE_WRAP_T, _Gl.CLAMP_TO_EDGE),
    ]) {
      _gl.texParameteri(_Gl.TEXTURE_2D, name, value);
    }
  }

  late final _Sampler _pixelSampler = _makeSampler(_Gl.NEAREST, _Gl.NEAREST);
  late final _Sampler _smoothSampler = _makeSampler(_Gl.LINEAR, _Gl.LINEAR);
  late final _Sampler _smallSampler = _makeSampler(
    _Gl.LINEAR_MIPMAP_LINEAR,
    _Gl.LINEAR,
  );

  _Sampler _makeSampler(int whenSmaller, int whenLarger) {
    final sampler = _gl.createSampler();
    for (final (name, value) in [
      (_Gl.TEXTURE_MIN_FILTER, whenSmaller),
      (_Gl.TEXTURE_MAG_FILTER, whenLarger),
      (_Gl.TEXTURE_WRAP_S, _Gl.CLAMP_TO_EDGE),
      (_Gl.TEXTURE_WRAP_T, _Gl.CLAMP_TO_EDGE),
    ]) {
      _gl.samplerParameteri(sampler, name, value);
    }
    return sampler;
  }

  /// Has the programs find the images of [part] where they look for them.
  void _bindImages(Flut5MeshPart part) {
    final images = part.images;
    for (var place = 0; place < images.count; place++) {
      final kept = _images[images.imageAt(place)]!;
      final quality = images.qualityAt(place);
      _gl
        ..activeTexture(_Gl.TEXTURE0 + place)
        ..bindTexture(_Gl.TEXTURE_2D, kept.texture);
      if (quality == ui.FilterQuality.medium && !kept.hasSmallerCopies) {
        _gl.generateMipmap(_Gl.TEXTURE_2D);
        kept.hasSmallerCopies = true;
      }
      _gl.bindSampler(place, switch (quality) {
        ui.FilterQuality.none => _pixelSampler,
        ui.FilterQuality.low => _smoothSampler,
        ui.FilterQuality.medium || ui.FilterQuality.high => _smallSampler,
      });
    }
  }

  void _unbindSamplers(int count) {
    for (var place = 0; place < count; place++) {
      _gl.bindSampler(place, null);
    }
  }

  // ── Frames ────────────────────────────────────────────────────────────

  late final _Numbers _positions = _Numbers(_gl);
  late final _Numbers _coordinates = _Numbers(_gl);
  late final _Numbers _colors = _Numbers(_gl);
  late final _VertexArray _corners = _makeCorners();

  late final _Numbers _transforms = _Numbers(_gl);
  late final _Numbers _rects = _Numbers(_gl);
  late final _Numbers _tints = _Numbers(_gl);
  late final _VertexArray _sprites = _makeSprites();

  _VertexArray _makeCorners() {
    final corners = _gl.createVertexArray();
    _gl.bindVertexArray(corners);
    _positions.feed(0, numbers: 2);
    _coordinates.feed(1, numbers: 2);
    _colors.feedColors(2);
    return corners;
  }

  _VertexArray _makeSprites() {
    final sprites = _gl.createVertexArray();
    _gl.bindVertexArray(sprites);
    for (var i = 0; i < 3; i++) {
      _gl.vertexAttribDivisor(i, 1);
    }
    return sprites;
  }

  @override
  int get frameCount => _frameCount;
  int _frameCount = 0;

  void _startDrawing() => _gl
    ..bindFramebuffer(_Gl.FRAMEBUFFER, _target)
    ..viewport(0, 0, _width, _height);

  @override
  void draw(Flut5ShapeMesh frame, ui.Size size) {
    _frameCount++;
    _startDrawing();
    _gl.enable(_Gl.BLEND);
    if (frame.positions.isNotEmpty) {
      _positions.set(frame.positions.toJS);
      _coordinates.set(frame.coordinates.toJS);
      _colors.set(frame.colors.toJS);
    }
    if (frame.spriteColors.isNotEmpty) {
      _transforms.set(frame.spriteTransforms.toJS);
      _rects.set(frame.spriteRects.toJS);
      _tints.set(frame.spriteColors.toJS);
    }
    for (var i = 0; i < frame.partCount; i++) {
      final part = frame.partAt(i);
      if (part.fill case final color?) {
        _drawFill(color, replaces: part.replaces);
      } else if (part.spriteCount > 0) {
        _drawRun(part, size);
      } else if (frame.vertexCountOf(i) case final count when count > 0) {
        _drawCorners(part, count, size);
      }
    }
    _unbindSamplers(_mostImages);
  }

  static const int _mostImages = 12;

  void _drawFill(ui.Color color, {required bool replaces}) {
    final alpha = color.a;
    final red = color.r * alpha, green = color.g * alpha;
    final blue = color.b * alpha;
    if (replaces) {
      _gl
        ..clearColor(red, green, blue, alpha)
        ..clear(_Gl.COLOR_BUFFER_BIT);
      return;
    }
    _blend(ui.BlendMode.srcOver);
    _fill.use();
    _gl
      ..uniform4f(_fill.placeOf('u_color'), red, green, blue, alpha)
      ..bindVertexArray(_noCorners)
      ..drawArrays(_Gl.TRIANGLES, 0, 3);
  }

  void _drawCorners(Flut5MeshPart part, int count, ui.Size size) {
    final program = part.images.count == 0 ? _shapes : _shapesAndSprites;
    _blend(part.mode);
    _bindImages(part);
    final corners = _corners;
    program.use();
    _gl
      ..uniform2f(program.placeOf('u_size'), size.width, size.height)
      ..bindVertexArray(corners)
      ..drawArrays(_Gl.TRIANGLE_STRIP, part.firstVertex, count);
    _clampAfter(part.mode);
  }

  void _drawRun(Flut5MeshPart part, ui.Size size) {
    final (xx, yx, xy, yy, dx, dy) = part.axes;
    final first = part.firstSprite;
    _blend(part.mode);
    _bindImages(part);
    _gl.bindVertexArray(_sprites);
    _transforms.feed(0, numbers: 4, first: first);
    _rects.feed(1, numbers: 4, first: first);
    _tints.feedColors(2, first: first);
    _run.use();
    _gl
      ..uniform2f(_run.placeOf('u_size'), size.width, size.height)
      ..uniform2f(_run.placeOf('u_origin'), dx, dy)
      ..uniformMatrix2fv(
        _run.placeOf('u_axes'),
        false,
        Float32List.fromList([xx, yx, xy, yy]).toJS,
      )
      ..drawArraysInstanced(_Gl.TRIANGLE_STRIP, 0, 4, part.spriteCount);
    _clampAfter(part.mode);
  }

  void _blend(ui.BlendMode mode) => switch (mode) {
    ui.BlendMode.plus => _gl.blendFunc(_Gl.ONE, _Gl.ONE),
    ui.BlendMode.screen => _gl.blendFunc(_Gl.ONE, _Gl.ONE_MINUS_SRC_COLOR),
    _ => _gl.blendFunc(_Gl.ONE, _Gl.ONE_MINUS_SRC_ALPHA),
  };

  /// Colours that were added up end at white on a canvas, but go on in a
  /// texture of floats. They would take longer to fade then.
  void _clampAfter(ui.BlendMode mode) {
    if (!_hasFloats || mode != ui.BlendMode.plus) return;
    _fill.use();
    _gl
      ..blendEquation(_Gl.MIN)
      ..uniform4f(_fill.placeOf('u_color'), 1, 1, 1, 1)
      ..bindVertexArray(_noCorners)
      ..drawArrays(_Gl.TRIANGLES, 0, 3)
      ..blendEquation(_Gl.FUNC_ADD);
  }

  // ── Pictures ──────────────────────────────────────────────────────────
  //
  // An image made from a canvas is read when it is first drawn, by CanvasKit.
  // It takes a moment to make, but no pixels are needed for it: so there is
  // always one ready for the next picture, and that is on the screen with the
  // frame it belongs to.
  //
  // The WebAssembly renderer draws on another thread, which can't see the
  // canvas. It gets each picture handed over, and has it a little later.

  static const bool _isReadLate = !kIsWasm;
  static const int _mostOnTheirWay = 2;

  ui.Image? _nextPicture;
  int _picturesOnTheirWay = 0;
  ({ui.Image image, int frameCount})? _arrived;

  /// The [frameCount] of the last picture that was asked for.
  int _lastCountAsked = -1;

  /// Tells the pictures for the current size from older ones.
  int _generation = 0;

  @override
  ({ui.Image image, int frameCount})? takePicture() {
    final hasNews = _frameCount != _lastCountAsked;
    if (_isReadLate) {
      if (!hasNews) return null;
      final image = _nextPicture;
      _nextPicture = null;
      _prepareNextPicture();
      if (image == null) return null;
      _lastCountAsked = _frameCount;
      _drawOnCanvas();
      return (image: image, frameCount: _frameCount);
    }
    if (hasNews && _picturesOnTheirWay < _mostOnTheirWay) {
      _lastCountAsked = _frameCount;
      _drawOnCanvas();
      _handOver(_canvas.transferToImageBitmap(), _frameCount);
    }
    final arrived = _arrived;
    _arrived = null;
    if (arrived != null) _keeper.show(arrived.image);
    return arrived;
  }

  @override
  bool get hasPictureAtOnce => _isReadLate && _nextPicture != null;

  void _drawOnCanvas() {
    _copy.use();
    _gl
      ..bindFramebuffer(_Gl.FRAMEBUFFER, null)
      ..viewport(0, 0, _width, _height)
      ..disable(_Gl.BLEND)
      ..activeTexture(_Gl.TEXTURE0)
      ..bindTexture(_Gl.TEXTURE_2D, _trail)
      ..uniform1f(_copy.placeOf('u_height'), _height.toDouble())
      ..bindVertexArray(_noCorners)
      ..drawArrays(_Gl.TRIANGLES, 0, 3);
  }

  Future<ui.Image> _makeImage(JSObject source, int width, int height) async =>
      ui_web.createImageFromTextureSource(
        source,
        width: width,
        height: height,
        transferOwnership: true,
      );

  Future<void> _prepareNextPicture() async {
    final generation = _generation;
    ui.Image? image;
    try {
      image = await _makeImage(_canvas, _width, _height);
    } catch (_) {
      _isBroken = true;
    }
    if (generation != _generation || _nextPicture != null) {
      image?.dispose();
    } else {
      _nextPicture = image;
    }
  }

  Future<void> _handOver(JSObject bitmap, int frameCount) async {
    final generation = _generation;
    _picturesOnTheirWay++;
    ui.Image? image;
    try {
      image = await _makeImage(bitmap, _width, _height);
    } catch (_) {
      _isBroken = true;
    }
    _picturesOnTheirWay--;
    if (image == null) return;
    if (generation != _generation) {
      image.dispose();
      return;
    }
    _arrived?.image.dispose();
    _arrived = (image: image, frameCount: frameCount);
  }

  /// Only for WebAssembly, see [takePicture].
  final Flut5PictureKeeper _keeper = Flut5PictureKeeper();

  void _dropPictures() {
    _generation++;
    _nextPicture?.dispose();
    _nextPicture = null;
    _arrived?.image.dispose();
    _arrived = null;
    if (_isReadLate) _prepareNextPicture();
  }

  // ── The proof ─────────────────────────────────────────────────────────

  static const int _proofSize = 2;

  /// Hands a small picture to Flutter's renderer in the same way as trails are,
  /// and looks at what it draws. All kinds of browsers and settings are out
  /// there: some may read the canvas too early, turn it upside down or treat
  /// see-through colours differently. A sketch does without the surface then.
  Future<void> _proveItself() async {
    // Premultiplied, from the top left to the bottom right.
    const expected = [
      [128, 0, 0, 128],
      [0, 255, 0, 255],
      [0, 0, 64, 191],
      [0, 0, 0, 0],
    ];
    try {
      ui.Image? image;
      if (_isReadLate) {
        image = await _makeImage(_canvas, _proofSize, _proofSize);
      }
      _gl
        ..bindFramebuffer(_Gl.FRAMEBUFFER, null)
        ..enable(_Gl.SCISSOR_TEST);
      for (var i = 0; i < 4; i++) {
        final [red, green, blue, alpha] = expected[i];
        _gl
          ..scissor(i % 2, 1 - i ~/ 2, 1, 1)
          ..clearColor(red / 255, green / 255, blue / 255, alpha / 255)
          ..clear(_Gl.COLOR_BUFFER_BIT);
      }
      _gl.disable(_Gl.SCISSOR_TEST);
      image ??= await _makeImage(
        _canvas.transferToImageBitmap(),
        _proofSize,
        _proofSize,
      );
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImage(image, ui.Offset.zero, ui.Paint());
      final picture = recorder.endRecording();
      final drawn = await picture.toImage(_proofSize, _proofSize);
      final pixels = await drawn.toByteData();
      picture.dispose();
      drawn.dispose();
      _keeper.retire(image);
      _hasProof = pixels != null && _isAsExpected(pixels, expected);
    } catch (_) {
      // Not without a surface, then.
    }
    if (!_hasProof) _isBroken = true;
  }

  static bool _isAsExpected(ByteData pixels, List<List<int>> expected) {
    for (var i = 0; i < 16; i++) {
      final difference = pixels.getUint8(i) - expected[i ~/ 4][i % 4];
      if (difference.abs() > 2) return false;
    }
    return true;
  }

  @override
  void release() {
    for (final kept in _images.values) {
      _gl.deleteTexture(kept.texture);
    }
    _images.clear();
    _keeper.clear();
    resize(1, 1);
    _isClaimed = false;
  }
}

class _KeptImage(final _Texture texture) {
  bool hasSmallerCopies = false;
}

/// A buffer of numbers for corners or sprites.
class _Numbers(final _Gl _gl) {
  late final _Buffer _buffer = _gl.createBuffer();

  void set(JSObject numbers) => _gl
    ..bindBuffer(_Gl.ARRAY_BUFFER, _buffer)
    ..bufferData(_Gl.ARRAY_BUFFER, numbers, _Gl.STREAM_DRAW);

  /// Has the input at [location] take [numbers] of them at a time, from the
  /// [first] group on.
  void feed(int location, {required int numbers, int first = 0}) => _gl
    ..bindBuffer(_Gl.ARRAY_BUFFER, _buffer)
    ..enableVertexAttribArray(location)
    ..vertexAttribPointer(
      location,
      numbers,
      _Gl.FLOAT,
      false,
      0,
      first * numbers * 4,
    );

  void feedColors(int location, {int first = 0}) => _gl
    ..bindBuffer(_Gl.ARRAY_BUFFER, _buffer)
    ..enableVertexAttribArray(location)
    ..vertexAttribPointer(location, 4, _Gl.UNSIGNED_BYTE, true, 0, first * 4);
}

class _Program(final _Gl _gl, String corners, String pixels) {
  this {
    for (final (kind, text) in [
      (_Gl.VERTEX_SHADER, corners),
      (_Gl.FRAGMENT_SHADER, pixels),
    ]) {
      final shader = _gl.createShader(kind);
      _gl
        ..shaderSource(shader, text)
        ..compileShader(shader)
        ..attachShader(_program, shader)
        ..deleteShader(shader);
    }
    _gl.linkProgram(_program);
    final isLinked = _gl.getProgramParameter(_program, _Gl.LINK_STATUS);
    if (!(isLinked as JSBoolean).toDart) {
      throw StateError('WebGL: ${_gl.getProgramInfoLog(_program)}');
    }
  }

  late final _GlProgram _program = _gl.createProgram();
  final Map<String, _Place?> _places = {};

  void use() => _gl.useProgram(_program);

  _Place? placeOf(String uniform) => _places.putIfAbsent(
    uniform,
    () => _gl.getUniformLocation(_program, uniform),
  );
}

// ── What the browser offers ─────────────────────────────────────────────

@JS('OffscreenCanvas')
extension type _Canvas._(JSObject _) implements JSObject {
  external factory _Canvas(int width, int height);
  external set width(int width);
  external set height(int height);
  external _Gl? getContext(String kind, _GlOptions options);
  external JSObject transferToImageBitmap();
}

extension type _GlOptions._(JSObject _) implements JSObject {
  external factory _GlOptions({
    bool alpha,
    bool premultipliedAlpha,
    bool antialias,
    bool depth,
    bool stencil,
    bool preserveDrawingBuffer,
    bool failIfMajorPerformanceCaveat,
  });
}

extension type _Texture(JSObject _) implements JSObject;
extension type _Framebuffer(JSObject _) implements JSObject;
extension type _VertexArray(JSObject _) implements JSObject;
extension type _Buffer(JSObject _) implements JSObject;
extension type _Sampler(JSObject _) implements JSObject;
extension type _Shader(JSObject _) implements JSObject;
extension type _GlProgram(JSObject _) implements JSObject;
extension type _Place(JSObject _) implements JSObject;

extension type _Gl(JSObject _) implements JSObject {
  // The names are WebGL's.
  // ignore_for_file: constant_identifier_names
  static const int TRIANGLES = 0x0004;
  static const int TRIANGLE_STRIP = 0x0005;
  static const int ONE = 1;
  static const int ONE_MINUS_SRC_COLOR = 0x0301;
  static const int ONE_MINUS_SRC_ALPHA = 0x0303;
  static const int FUNC_ADD = 0x8006;
  static const int MIN = 0x8007;
  static const int ARRAY_BUFFER = 0x8892;
  static const int STREAM_DRAW = 0x88E0;
  static const int BLEND = 0x0BE2;
  static const int DITHER = 0x0BD0;
  static const int SCISSOR_TEST = 0x0C11;
  static const int MAX_TEXTURE_SIZE = 0x0D33;
  static const int UNPACK_ALIGNMENT = 0x0CF5;
  static const int TEXTURE_2D = 0x0DE1;
  static const int UNSIGNED_BYTE = 0x1401;
  static const int FLOAT = 0x1406;
  static const int HALF_FLOAT = 0x140B;
  static const int RGBA = 0x1908;
  static const int RGBA8 = 0x8058;
  static const int RGBA16F = 0x881A;
  static const int FRAGMENT_SHADER = 0x8B30;
  static const int VERTEX_SHADER = 0x8B31;
  static const int LINK_STATUS = 0x8B82;
  static const int NEAREST = 0x2600;
  static const int LINEAR = 0x2601;
  static const int LINEAR_MIPMAP_LINEAR = 0x2703;
  static const int TEXTURE_MAG_FILTER = 0x2800;
  static const int TEXTURE_MIN_FILTER = 0x2801;
  static const int TEXTURE_WRAP_S = 0x2802;
  static const int TEXTURE_WRAP_T = 0x2803;
  static const int CLAMP_TO_EDGE = 0x812F;
  static const int TEXTURE0 = 0x84C0;
  static const int COLOR_BUFFER_BIT = 0x4000;
  static const int FRAMEBUFFER = 0x8D40;
  static const int COLOR_ATTACHMENT0 = 0x8CE0;
  static const int FRAMEBUFFER_COMPLETE = 0x8CD5;

  external bool isContextLost();
  external JSObject? getExtension(String name);
  external JSAny? getParameter(int name);
  external void enable(int what);
  external void disable(int what);
  external void pixelStorei(int name, int value);
  external void viewport(int x, int y, int width, int height);
  external void scissor(int x, int y, int width, int height);
  external void clearColor(num red, num green, num blue, num alpha);
  external void clear(int what);
  external void blendFunc(int source, int target);
  external void blendEquation(int mode);

  external _Texture createTexture();
  external void deleteTexture(_Texture? texture);
  external void activeTexture(int unit);
  external void bindTexture(int kind, _Texture? texture);
  external void texParameteri(int kind, int name, int value);
  external void generateMipmap(int kind);
  external void texImage2D(
    int kind,
    int level,
    int storedAs,
    int width,
    int height,
    int border,
    int format,
    int type,
    JSObject? pixels,
  );
  external _Sampler createSampler();
  external void samplerParameteri(_Sampler sampler, int name, int value);
  external void bindSampler(int unit, _Sampler? sampler);

  external _Framebuffer createFramebuffer();
  external void bindFramebuffer(int kind, _Framebuffer? framebuffer);
  external void framebufferTexture2D(
    int kind,
    int attachment,
    int textureKind,
    _Texture texture,
    int level,
  );
  external int checkFramebufferStatus(int kind);

  external _Shader createShader(int kind);
  external void shaderSource(_Shader shader, String text);
  external void compileShader(_Shader shader);
  external void deleteShader(_Shader shader);
  external _GlProgram createProgram();
  external void attachShader(_GlProgram program, _Shader shader);
  external void linkProgram(_GlProgram program);
  external JSAny? getProgramParameter(_GlProgram program, int name);
  external String? getProgramInfoLog(_GlProgram program);
  external void useProgram(_GlProgram program);
  external _Place? getUniformLocation(_GlProgram program, String name);
  external void uniform1i(_Place? place, int x);
  external void uniform1f(_Place? place, num x);
  external void uniform2f(_Place? place, num x, num y);
  external void uniform4f(_Place? place, num x, num y, num z, num w);
  external void uniformMatrix2fv(
    _Place? place,
    bool transposes,
    JSFloat32Array numbers,
  );

  external _Buffer createBuffer();
  external void bindBuffer(int kind, _Buffer buffer);
  external void bufferData(int kind, JSObject numbers, int usage);
  external _VertexArray createVertexArray();
  external void bindVertexArray(_VertexArray array);
  external void enableVertexAttribArray(int location);
  external void vertexAttribPointer(
    int location,
    int numbers,
    int type,
    bool normalizes,
    int stride,
    int offset,
  );
  external void vertexAttribDivisor(int location, int divisor);
  external void drawArrays(int mode, int first, int count);
  external void drawArraysInstanced(int mode, int first, int count, int times);
}
