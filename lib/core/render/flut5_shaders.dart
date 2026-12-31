import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;

import '../flut5_console.dart';

/// The package's fragment shaders, loaded once per process.
///
/// Loading is asynchronous. [Flut5Canvas] starts it when it is created,
/// without waiting — an engine asset load never completes under a widget
/// test's fake clock, so awaiting it would stall `setup()` — and it normally
/// lands before the first frame. Code that replays a render queue on its own
/// canvas, tests included, should await [load] first.
abstract final class Flut5Shaders() {
  static Future<void>? _loading;
  static bool _loaded = false;
  static ui.FragmentProgram? _palette;
  static ui.FragmentProgram? _dither;
  static ui.FragmentProgram? _blurredShape;
  static ui.FragmentProgram? _blurredFigure;
  static ui.FragmentProgram? _light;
  static ui.FragmentProgram? _shapes;
  static ui.FragmentProgram? _shapesOfLight;
  static ui.FragmentProgram? _sprites;
  static String? _shapeFunctions;

  /// Whether [load] has started and not finished yet.
  static bool get isLoading => _loading != null && !_loaded;

  /// Snaps an image to the nearest colours of a palette — see
  /// `shaders/flut5_palette.frag`. `null` until [load] completes, or when
  /// the shader could not be loaded.
  static ui.FragmentProgram? get palette => _palette;

  /// Turns an image into a pattern of a few colours — see
  /// `shaders/flut5_dither.frag`. `null` until [load] completes, or when the
  /// shader could not be loaded.
  static ui.FragmentProgram? get dither => _dither;

  /// Draws shapes under `blur()` — see `shaders/flut5_blurred_shape.frag`.
  /// `null` until [load] completes: layers do it until then.
  static ui.FragmentProgram? get blurredShape => _blurredShape;

  /// Draws `beginBlur()` groups of a few shapes — see
  /// `shaders/flut5_blurred_figure.frag`. `null` until [load] completes.
  static ui.FragmentProgram? get blurredFigure => _blurredFigure;

  /// Adds light without opacity — see `shaders/flut5_light.frag`. `null` until
  /// [load] completes.
  static ui.FragmentProgram? get light => _light;

  /// Draws the meshes of `Flut5ShapeMesh` — see `shaders/flut5_shapes.frag`.
  /// Only loaded in browsers, and `null` until [load] completes.
  static ui.FragmentProgram? get shapes => _shapes;

  /// Like [shapes], for meshes of shapes that only add light — see
  /// `shaders/flut5_shapes_light.frag`.
  static ui.FragmentProgram? get shapesOfLight => _shapesOfLight;

  /// Like [shapes], for meshes with images and text in them — see
  /// `shaders/flut5_sprites.frag`.
  static ui.FragmentProgram? get sprites => _sprites;

  /// The text of `shaders/flut5_shapes.glsl`, which [shapes] and [sprites]
  /// include, for the WebGL programs of trails. It is there when they are.
  static String? get shapeFunctions => _shapeFunctions;

  /// Whether to load the shaders of meshes, or `null` to go by the platform.
  /// Test seam, to be set before the first [load].
  @visibleForTesting
  static bool? debugLoadsShapes;

  /// Loads every shader. Safe to call any number of times; never throws — a
  /// shader that fails to load stays `null`, with a console warning.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    final drawsMeshes = debugLoadsShapes ?? kIsWeb;
    final shapes = drawsMeshes ? _program('flut5_shapes.frag') : null;
    final shapesOfLight = drawsMeshes
        ? _program('flut5_shapes_light.frag')
        : null;
    final sprites = drawsMeshes ? _program('flut5_sprites.frag') : null;
    final shapeFunctions = drawsMeshes ? _text('flut5_shapes.glsl') : null;
    final light = _program('flut5_light.frag');
    final blurredShape = _program('flut5_blurred_shape.frag');
    final blurredFigure = _program('flut5_blurred_figure.frag');
    final dither = _program('flut5_dither.frag');
    _palette = await _program('flut5_palette.frag');
    _dither = await dither;
    _blurredShape = await blurredShape;
    _blurredFigure = await blurredFigure;
    _light = await light;
    _shapeFunctions = await shapeFunctions;
    _shapesOfLight = await shapesOfLight;
    _shapes = await shapes;
    _sprites = await sprites;
    _loaded = true;
  }

  static Future<ui.FragmentProgram?> _program(String name) =>
      _loadAsset(name, ui.FragmentProgram.fromAsset);

  static Future<String?> _text(String name) =>
      _loadAsset(name, (key) => rootBundle.loadString(key, cache: false));

  /// Has [load] load [name] under the key an app sees for a package asset,
  /// falling back to the bare key the package's own tests and example see.
  static Future<T?> _loadAsset<T extends Object>(
    String name,
    Future<T> Function(String key) load,
  ) async {
    Object? failure;
    for (final key in ['packages/flut5/shaders/$name', 'shaders/$name']) {
      try {
        return await load(key);
      } catch (e) {
        failure = e;
      }
    }
    Flut5Console.printLater(
      'Flut5: could not load the shader $name ($failure). Features that '
      'need it will draw without it.',
    );
    return null;
  }
}
