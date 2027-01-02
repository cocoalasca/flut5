import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart' show kDebugMode, kIsWasm;

import '../flut5_console.dart';
import 'flut5_picture_keeper.dart';
import 'flut5_shaders.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_trail_proof.dart';
import 'flut5_trail_shaders.dart';
import 'flut5_trail_surface.dart';

/// The page's surface, made when the first trail needs one.
_WebGlSurface? _surface;
bool _hasSurface = true;

Flut5TrailSurface? claimSurface() {
  if (!_hasSurface) return null;
  final functions = Flut5Shaders.shapeFunctions;
  if (functions == null) return null;
  final surface = _surface ??= _WebGlSurface.open(functions);
  if (surface == null || surface.isBroken) {
    _surface = null;
    _hasSurface = false;
    return null;
  }
  return surface._claim() ? surface : null;
}

/// The context of the surface, kept by the page. A hot restart starts the app
/// anew in the same page and leaves its contexts open. Browsers allow about 16:
/// after a few restarts they would take away ones that are in use.
@JS('flut5TrailContext')
external _Gl? _contextOnPage;

/// Closes the context from before a hot restart, and has the page keep [gl].
/// Only debug builds can be restarted.
void _replaceContextOnPage(_Gl gl) {
  if (!kDebugMode) return;
  final old = _contextOnPage?.getExtension('WEBGL_lose_context');
  if (old != null) _LoseContext(old).loseContext();
  _contextOnPage = gl;
}

/// A [Flut5TrailSurface] in a WebGL 2 context on a canvas of its own.
class _WebGlSurface._(
  final _Canvas _canvas,
  final _Gl _gl,

  /// See [Flut5Shaders.shapeFunctions].
  final String _shapeFunctions,
) implements Flut5TrailSurface {
  this {
    _formats = [
      if (_gl.getExtension('EXT_texture_norm16') != null) _Format.fine,
      if (_gl.getExtension('EXT_color_buffer_float') != null ||
          _gl.getExtension('EXT_color_buffer_half_float') != null)
        _Format.floats,
      _Format.bytes,
    ];
    _mixesModes = _gl.getExtension('WEBGL_blend_func_extended') != null;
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

  static _WebGlSurface? open(String shapeFunctions) {
    try {
      final canvas = _Canvas(Flut5TrailProof.side, Flut5TrailProof.side);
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
      if (gl == null) return null;
      _replaceContextOnPage(gl);
      return _WebGlSurface._(canvas, gl, shapeFunctions);
    } catch (_) {
      return null;
    }
  }

  @override
  late final int longestSide;

  /// What the texture to draw on can be made of, the best first. All but the
  /// last are only worth a try.
  late final List<_Format> _formats;
  _Format get _format => _formats.first;

  /// Whether the GPU can blend each pixel of a draw call in another mode.
  late final bool _mixesModes;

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
    Flut5TrailShaders.shapes(_shapeFunctions),
  );
  late final _Program _shapesAndSprites = _Program(
    _gl,
    Flut5TrailShaders.corners,
    Flut5TrailShaders.shapesAndSprites(_shapeFunctions),
    imageCount: _mostImages,
  );
  late final _Program _mixedShapes = _Program(
    _gl,
    Flut5TrailShaders.mixedCorners,
    Flut5TrailShaders.shapes(_shapeFunctions, isMixed: true),
  );
  late final _Program _mixedShapesAndSprites = _Program(
    _gl,
    Flut5TrailShaders.mixedCorners,
    Flut5TrailShaders.shapesAndSprites(_shapeFunctions, isMixed: true),
    imageCount: _mostImages,
  );
  late final _Program _run = _Program(
    _gl,
    Flut5TrailShaders.run,
    Flut5TrailShaders.runPixels,
  );
  late final _Program _runCover = _Program(
    _gl,
    Flut5TrailShaders.run,
    Flut5TrailShaders.runCover,
  );

  /// Makes all programs a trail may need. One that the browser refuses throws
  /// here, and not in the middle of a frame.
  ///
  /// The browser compiles them side by side, next to the app. The first time it
  /// takes a few hundred milliseconds, in which the sketch runs on.
  Future<void> _makePrograms() async {
    final programs = [
      _fill,
      _copy,
      _picture,
      _shapes,
      _shapesAndSprites,
      _run,
      _runCover,
      if (_mixesModes) ...[_mixedShapes, _mixedShapesAndSprites],
    ];
    final canAsk = _gl.getExtension('KHR_parallel_shader_compile') != null;
    while (canAsk && !programs.every((program) => program.isCompiled)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    for (final program in programs) {
      program.finish();
    }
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
      while (!_makeTrail()) {
        if (_formats.length == 1) {
          _isBroken = true;
          break;
        }
        _formats.removeAt(0);
      }
    }
    clear();
  }

  /// Makes the texture to draw on. Returns whether the GPU can draw on it.
  bool _makeTrail() {
    _dropDepths();
    _gl
      ..activeTexture(_Gl.TEXTURE0)
      ..bindTexture(_Gl.TEXTURE_2D, _trail)
      ..texImage2D(
        _Gl.TEXTURE_2D,
        0,
        _format.storedAs,
        _width,
        _height,
        0,
        _Gl.RGBA,
        _format.type,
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
    return _gl.checkFramebufferStatus(_Gl.FRAMEBUFFER) ==
        _Gl.FRAMEBUFFER_COMPLETE;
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
    _images[image] = _KeptImage(texture, _opaqueShareOf(rgba));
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

  /// About how many of the pixels in [rgba] hide what they are drawn over.
  static double _opaqueShareOf(Uint8List rgba) {
    final count = rgba.length ~/ 4;
    // Odd, to not look at the same columns in every row.
    final step = count ~/ 4096 | 1;
    var looked = 0, opaque = 0;
    for (var i = 0; i < count; i += step) {
      looked++;
      if (rgba[4 * i + 3] == 0xFF) opaque++;
    }
    return opaque / looked;
  }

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
  late final _Numbers _modes = _Numbers(_gl);
  late final _VertexArray _corners = _makeCorners();
  late final _VertexArray _mixedCorners = _makeCorners(haveModes: true);

  late final _Numbers _transforms = _Numbers(_gl);
  late final _Numbers _rects = _Numbers(_gl);
  late final _Numbers _tints = _Numbers(_gl);
  late final _VertexArray _sprites = _makeSprites();

  _VertexArray _makeCorners({bool haveModes = false}) {
    final corners = _gl.createVertexArray();
    _gl.bindVertexArray(corners);
    _positions.feed(0, numbers: 2);
    _coordinates.feed(1, numbers: 2);
    _colors.feedColors(2);
    if (haveModes) _modes.feedBytes(3);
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
    var hasModes = false;
    for (var i = 0; i < frame.partCount; i++) {
      final part = frame.partAt(i);
      if (part.fill case final color?) {
        _drawFill(color, part.clip, size, replaces: part.replaces);
        continue;
      }
      if (part.spriteCount > 0) {
        _drawRun(part, size, frame.opaqueAreaOf(part));
        continue;
      }
      final first = part.firstVertex, last = _lastWith(frame, i);
      var count = 0;
      for (; i < last; i++) {
        count += frame.vertexCountOf(i);
      }
      count += frame.vertexCountOf(last);
      if (count == 0) continue;
      final isMixed = !identical(part, frame.partAt(last));
      if (isMixed && !hasModes) {
        _uploadModes(frame);
        hasModes = true;
      }
      _drawCorners(frame.partAt(last), first, count, size, isMixed: isMixed);
    }
    _unbindSamplers(_mostImages);
  }

  /// The last part of [frame] that can be drawn together with the one at
  /// [index]: they all are corners, with the images of each in their places
  /// among those of the next.
  int _lastWith(Flut5ShapeMesh frame, int index) {
    var last = index;
    if (!_mixesModes || !_format.endsAtWhite || frame.partAt(index).isLight) {
      return last;
    }
    while (last + 1 < frame.partCount) {
      final next = frame.partAt(last + 1);
      if (next.isClosed ||
          next.clip != frame.partAt(last).clip ||
          next.isLight ||
          !next.images.startsWith(frame.partAt(last).images)) {
        break;
      }
      last++;
    }
    return last;
  }

  Uint8List _modeOfCorner = Uint8List(0);

  void _uploadModes(Flut5ShapeMesh frame) {
    final count = frame.vertexCount;
    if (count > _modeOfCorner.length) _modeOfCorner = Uint8List(2 * count);
    for (var i = 0; i < frame.partCount; i++) {
      final part = frame.partAt(i), first = part.firstVertex;
      _modeOfCorner.fillRange(
        first,
        first + frame.vertexCountOf(i),
        Flut5TrailShaders.mixedModes.indexOf(part.mode),
      );
    }
    _modes.set(Uint8List.sublistView(_modeOfCorner, 0, count).toJS);
  }

  static const int _mostImages = 12;

  /// Has the program that is in use, [program], cut off what it draws at [clip],
  /// on a surface that is [size] in logical pixels.
  void _clipTo(_Program program, ui.RRect? clip, ui.Size size) {
    final radius = program.placeOf('u_clip_radius');
    if (clip == null) {
      _gl.uniform1f(radius, -1);
      return;
    }
    final toX = _width / size.width, toY = _height / size.height;
    _gl
      ..uniform4f(
        program.placeOf('u_clip'),
        clip.center.dx * toX,
        clip.center.dy * toY,
        clip.width / 2 * toX,
        clip.height / 2 * toY,
      )
      ..uniform1f(
        radius,
        math.min(clip.tlRadiusX, clip.shortestSide / 2) * toX,
      );
  }

  void _drawFill(
    ui.Color color,
    ui.RRect? clip,
    ui.Size size, {
    required bool replaces,
  }) {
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
    _clipTo(_fill, clip, size);
    _gl
      ..uniform4f(_fill.placeOf('u_color'), red, green, blue, alpha)
      ..bindVertexArray(_noCorners)
      ..drawArrays(_Gl.TRIANGLES, 0, 3);
  }

  /// Draws [count] corners from the [first] on with the images of [part], and in
  /// its blend mode, unless it [isMixed]: then each corner has its own.
  void _drawCorners(
    Flut5MeshPart part,
    int first,
    int count,
    ui.Size size, {
    required bool isMixed,
  }) {
    final hasImages = part.images.count > 0;
    final _Program program;
    if (isMixed) {
      program = hasImages ? _mixedShapesAndSprites : _mixedShapes;
      _gl.blendFunc(_Gl.ONE, _Gl.ONE_MINUS_SRC1_COLOR);
    } else {
      program = hasImages ? _shapesAndSprites : _shapes;
      _blend(part.mode, isLight: part.isLight);
    }
    _bindImages(part);
    // Made when first used, which binds something else.
    final corners = isMixed ? _mixedCorners : _corners;
    program.use();
    _clipTo(program, part.clip, size);
    _gl
      ..uniform2f(program.placeOf('u_size'), size.width, size.height)
      ..bindVertexArray(corners)
      ..drawArrays(_Gl.TRIANGLE_STRIP, first, count);
    if (!isMixed) _clampAfter(part.mode, size);
  }

  void _drawRun(Flut5MeshPart part, ui.Size size, double opaqueArea) {
    _bindImages(part);
    _gl.bindVertexArray(_sprites);
    final hides =
        part.mode == ui.BlendMode.srcOver &&
        opaqueArea * _images[part.images.imageAt(0)]!.opaqueShare >
            _fewestLayers * size.width * size.height &&
        _hasDepths();
    if (hides) _findHidden(part, size);
    _blend(part.mode);
    _useForRun(_run, part, size);
    _drawSprites(_run, part, 0, part.spriteCount);
    if (hides) _forgetHidden();
    _clampAfter(part.mode, size);
  }

  void _useForRun(
    _Program program,
    Flut5MeshPart part,
    ui.Size size, {
    double leastAlpha = 0,
  }) {
    final (xx, yx, xy, yy, dx, dy) = part.axes;
    program.use();
    _clipTo(program, part.clip, size);
    _gl
      ..uniform2f(program.placeOf('u_size'), size.width, size.height)
      ..uniform2f(program.placeOf('u_origin'), dx, dy)
      ..uniformMatrix2fv(
        program.placeOf('u_axes'),
        false,
        Float32List.fromList([xx, yx, xy, yy]).toJS,
      )
      ..uniform1f(program.placeOf('u_count'), part.spriteCount)
      ..uniform1f(program.placeOf('u_least_alpha'), leastAlpha);
  }

  /// Draws [count] sprites of [part] from the one at [first] on.
  void _drawSprites(
    _Program program,
    Flut5MeshPart part,
    int first,
    int count,
  ) {
    final sprite = part.firstSprite + first;
    _transforms.feed(0, numbers: 4, first: sprite);
    _rects.feed(1, numbers: 4, first: sprite);
    _tints.feedColors(2, first: sprite);
    _gl
      ..uniform1f(program.placeOf('u_first'), first)
      ..drawArraysInstanced(_Gl.TRIANGLE_STRIP, 0, 4, count);
  }

  // ── Hidden pixels ─────────────────────────────────────────────────────
  //
  // Thousands of letters lie many layers deep, and most of what the GPU blends is
  // covered by a later one. So the opaque pixels of a run are drawn ahead, only
  // into a depth buffer. Of what is blended then, the depth test leaves out all
  // that lies under them. The picture stays the same to the bit.

  /// How often the opaque pixels of a run have to cover the trail for it to look
  /// for hidden ones. Tiles that lie side by side cover it once and hide nothing.
  static const double _fewestLayers = 1.2;

  /// How many groups the opaque sprites are drawn in, the last one first. That
  /// way most of those that are hidden aren't drawn for depth either.
  static const int _groups = 8;

  _Renderbuffer? _depths;
  bool _canHaveDepths = true;

  /// Gives the trail a depth buffer if it has none. Returns whether it has one.
  /// Few trails need it, and it takes two bytes per pixel.
  bool _hasDepths() {
    if (_depths != null || !_canHaveDepths) return _canHaveDepths;
    final depths = _depths = _gl.createRenderbuffer();
    _gl
      ..bindRenderbuffer(_Gl.RENDERBUFFER, depths)
      ..renderbufferStorage(
        _Gl.RENDERBUFFER,
        _Gl.DEPTH_COMPONENT16,
        _width,
        _height,
      )
      ..framebufferRenderbuffer(
        _Gl.FRAMEBUFFER,
        _Gl.DEPTH_ATTACHMENT,
        _Gl.RENDERBUFFER,
        depths,
      );
    _canHaveDepths =
        _gl.checkFramebufferStatus(_Gl.FRAMEBUFFER) == _Gl.FRAMEBUFFER_COMPLETE;
    if (!_canHaveDepths) _dropDepths();
    return _canHaveDepths;
  }

  void _dropDepths() {
    // Only the framebuffer that is bound lets go of it.
    _gl
      ..bindFramebuffer(_Gl.FRAMEBUFFER, _target)
      ..deleteRenderbuffer(_depths);
    _depths = null;
  }

  /// Has the depth test leave out what is hidden in [part].
  void _findHidden(Flut5MeshPart part, ui.Size size) {
    _gl
      ..enable(_Gl.DEPTH_TEST)
      ..depthFunc(_Gl.LEQUAL)
      ..depthMask(true)
      ..clear(_Gl.DEPTH_BUFFER_BIT)
      ..colorMask(false, false, false, false);
    _useForRun(_runCover, part, size, leastAlpha: 1);
    final count = part.spriteCount, step = (count / _groups).ceil();
    for (var end = count; end > 0; end -= step) {
      final first = math.max(0, end - step);
      _drawSprites(_runCover, part, first, end - first);
    }
    _gl
      ..depthMask(false)
      ..colorMask(true, true, true, true);
  }

  void _forgetHidden() => _gl
    ..disable(_Gl.DEPTH_TEST)
    ..invalidateFramebuffer(_Gl.FRAMEBUFFER, [_Gl.DEPTH_ATTACHMENT.toJS].toJS);

  void _blend(ui.BlendMode mode, {bool isLight = false}) => switch (mode) {
    // What is there gets brighter, but covers no more.
    _ when isLight => _gl.blendFuncSeparate(
      _Gl.ONE,
      _Gl.ONE,
      _Gl.ZERO,
      _Gl.ONE,
    ),
    ui.BlendMode.plus => _gl.blendFunc(_Gl.ONE, _Gl.ONE),
    ui.BlendMode.screen => _gl.blendFunc(_Gl.ONE, _Gl.ONE_MINUS_SRC_COLOR),
    // On an opaque trail.
    ui.BlendMode.multiply => _gl.blendFunc(
      _Gl.DST_COLOR,
      _Gl.ONE_MINUS_SRC_ALPHA,
    ),
    _ => _gl.blendFunc(_Gl.ONE, _Gl.ONE_MINUS_SRC_ALPHA),
  };

  /// Colours that were added up end at white on a canvas, but go on in a
  /// texture of floats. They would take longer to fade then.
  void _clampAfter(ui.BlendMode mode, ui.Size size) {
    if (_format.endsAtWhite || mode != ui.BlendMode.plus) return;
    _fill.use();
    _clipTo(_fill, null, size);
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
  // frame it belongs to. Flutter doesn't promise that it reads this late, so
  // [_proveItself] looks. Made after the picture, as is usual, the image would
  // come too late for its frame: that one is drawn twice then, or shows late.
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

  /// Draws a tiny trail, hands it to Flutter's renderer in the same way as those
  /// of sketches, and looks at what that draws. All kinds of browsers and
  /// settings are out there: some may refuse a program, turn the picture upside
  /// down or treat see-through colours differently. A sketch does without the
  /// surface then.
  Future<void> _proveItself() async {
    const side = Flut5TrailProof.side;
    try {
      await _makePrograms();
      resize(side, side);
      for (final frame in Flut5TrailProof.frames()) {
        draw(frame, ui.Size.square(side.toDouble()));
      }
      ui.Image? image;
      if (_isReadLate) {
        // Trails make one image after the other from the canvas and drop them,
        // which must not take the canvas along.
        (await _makeImage(_canvas, side, side)).dispose();
        image = await _makeImage(_canvas, side, side);
      }
      _drawOnCanvas();
      image ??= await _makeImage(_canvas.transferToImageBitmap(), side, side);
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImage(image, ui.Offset.zero, ui.Paint());
      final picture = recorder.endRecording();
      final drawn = await picture.toImage(side, side);
      final pixels = await drawn.toByteData();
      picture.dispose();
      drawn.dispose();
      _keeper.retire(image);
      _hasProof = pixels != null && Flut5TrailProof.isIn(pixels);
      if (!_hasProof) giveUp('the test picture came out wrong');
    } catch (error) {
      giveUp(error);
    }
  }

  @override
  void giveUp(Object error) {
    _isBroken = true;
    Flut5Console.printLater(
      'Flut5: could not draw a trail with WebGL ($error). Flutter draws it '
      'instead, which takes longer.',
    );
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

/// What a texture to draw on is made of.
enum _Format(
  final int storedAs,
  final int type, {

  /// Whether colours can't get brighter than white, as on a canvas.
  required final bool endsAtWhite,
}) {
  /// 16 bits per channel, evenly spread.
  fine(_Gl.RGBA16, _Gl.UNSIGNED_SHORT, endsAtWhite: true),
  floats(_Gl.RGBA16F, _Gl.HALF_FLOAT, endsAtWhite: false),
  bytes(_Gl.RGBA8, _Gl.UNSIGNED_BYTE, endsAtWhite: true),
}

class _KeptImage(final _Texture texture, final double opaqueShare) {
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

  /// The same with one byte at a time, for a number from 0 to 255.
  void feedBytes(int location) => _gl
    ..bindBuffer(_Gl.ARRAY_BUFFER, _buffer)
    ..enableVertexAttribArray(location)
    ..vertexAttribPointer(location, 1, _Gl.UNSIGNED_BYTE, false, 0, 0);

  void feedColors(int location, {int first = 0}) => _gl
    ..bindBuffer(_Gl.ARRAY_BUFFER, _buffer)
    ..enableVertexAttribArray(location)
    ..vertexAttribPointer(location, 4, _Gl.UNSIGNED_BYTE, true, 0, first * 4);
}

class _Program(
  final _Gl _gl,
  String corners,
  String pixels, {

  /// How many images it takes, as `u_images`.
  final int _imageCount = 0,
}) {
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
  }

  /// Whether [finish] won't have to wait. Needs the extension
  /// `KHR_parallel_shader_compile`. A context that is lost has no answer.
  bool get isCompiled =>
      _gl.isContextLost() ||
      (_gl.getProgramParameter(
        _program,
        _Gl.COMPLETION_STATUS_KHR,
      ) as JSBoolean).toDart;

  /// Waits for the browser to be done with it. Throws if that didn't work.
  void finish() {
    final isLinked = _gl.getProgramParameter(_program, _Gl.LINK_STATUS);
    if (!(isLinked as JSBoolean).toDart) {
      throw StateError('${_gl.getProgramInfoLog(_program)}');
    }
    use();
    for (var i = 0; i < _imageCount; i++) {
      _gl.uniform1i(placeOf('u_images[$i]'), i);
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
extension type _Renderbuffer(JSObject _) implements JSObject;
extension type _VertexArray(JSObject _) implements JSObject;
extension type _Buffer(JSObject _) implements JSObject;
extension type _Sampler(JSObject _) implements JSObject;
extension type _Shader(JSObject _) implements JSObject;
extension type _GlProgram(JSObject _) implements JSObject;
extension type _Place(JSObject _) implements JSObject;

/// What `WEBGL_lose_context` gives.
extension type _LoseContext(JSObject _) implements JSObject {
  external void loseContext();
}

extension type _Gl(JSObject _) implements JSObject {
  // The names are WebGL's.
  // ignore_for_file: constant_identifier_names
  static const int TRIANGLES = 0x0004;
  static const int TRIANGLE_STRIP = 0x0005;
  static const int ZERO = 0;
  static const int ONE = 1;
  static const int ONE_MINUS_SRC_COLOR = 0x0301;
  static const int ONE_MINUS_SRC_ALPHA = 0x0303;
  static const int DST_COLOR = 0x0306;
  static const int ONE_MINUS_SRC1_COLOR = 0x88FA;
  static const int FUNC_ADD = 0x8006;
  static const int MIN = 0x8007;
  static const int ARRAY_BUFFER = 0x8892;
  static const int STREAM_DRAW = 0x88E0;
  static const int BLEND = 0x0BE2;
  static const int DEPTH_TEST = 0x0B71;
  static const int LEQUAL = 0x0203;
  static const int DITHER = 0x0BD0;
  static const int MAX_TEXTURE_SIZE = 0x0D33;
  static const int UNPACK_ALIGNMENT = 0x0CF5;
  static const int TEXTURE_2D = 0x0DE1;
  static const int UNSIGNED_BYTE = 0x1401;
  static const int UNSIGNED_SHORT = 0x1403;
  static const int FLOAT = 0x1406;
  static const int HALF_FLOAT = 0x140B;
  static const int RGBA = 0x1908;
  static const int RGBA8 = 0x8058;
  static const int RGBA16 = 0x805B;
  static const int RGBA16F = 0x881A;
  static const int FRAGMENT_SHADER = 0x8B30;
  static const int VERTEX_SHADER = 0x8B31;
  static const int LINK_STATUS = 0x8B82;
  static const int COMPLETION_STATUS_KHR = 0x91B1;
  static const int NEAREST = 0x2600;
  static const int LINEAR = 0x2601;
  static const int LINEAR_MIPMAP_LINEAR = 0x2703;
  static const int TEXTURE_MAG_FILTER = 0x2800;
  static const int TEXTURE_MIN_FILTER = 0x2801;
  static const int TEXTURE_WRAP_S = 0x2802;
  static const int TEXTURE_WRAP_T = 0x2803;
  static const int CLAMP_TO_EDGE = 0x812F;
  static const int TEXTURE0 = 0x84C0;
  static const int DEPTH_BUFFER_BIT = 0x0100;
  static const int COLOR_BUFFER_BIT = 0x4000;
  static const int FRAMEBUFFER = 0x8D40;
  static const int COLOR_ATTACHMENT0 = 0x8CE0;
  static const int DEPTH_ATTACHMENT = 0x8D00;
  static const int RENDERBUFFER = 0x8D41;
  static const int DEPTH_COMPONENT16 = 0x81A5;
  static const int FRAMEBUFFER_COMPLETE = 0x8CD5;

  external bool isContextLost();
  external JSObject? getExtension(String name);
  external JSAny? getParameter(int name);
  external void enable(int what);
  external void disable(int what);
  external void pixelStorei(int name, int value);
  external void viewport(int x, int y, int width, int height);
  external void clearColor(num red, num green, num blue, num alpha);
  external void clear(int what);
  external void colorMask(bool red, bool green, bool blue, bool alpha);
  external void depthMask(bool isWritten);
  external void depthFunc(int comparison);
  external void blendFunc(int source, int target);
  external void blendFuncSeparate(
    int source,
    int target,
    int sourceAlpha,
    int targetAlpha,
  );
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
  external void invalidateFramebuffer(int kind, JSArray<JSNumber> parts);
  external _Renderbuffer createRenderbuffer();
  external void deleteRenderbuffer(_Renderbuffer? renderbuffer);
  external void bindRenderbuffer(int kind, _Renderbuffer renderbuffer);
  external void renderbufferStorage(
    int kind,
    int storedAs,
    int width,
    int height,
  );
  external void framebufferRenderbuffer(
    int kind,
    int attachment,
    int renderbufferKind,
    _Renderbuffer renderbuffer,
  );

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
