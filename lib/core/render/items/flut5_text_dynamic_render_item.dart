import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flut5/text/flut5_letter_pass.dart';
import 'package:flut5/text/flut5_text_cache.dart';
import 'package:flut5/text/flut5_text_shaping.dart';

import '../../flut5_shadow.dart';
import '../flut5_paint_bounds.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_subject.dart';
import '../flut5_wide_gamut.dart';

/// Dynamic text in an item of its own: a label with no other text around it,
/// or text a batch can't take because of a gradient, a box to clip it to or a
/// paint an atlas can't apply.
class TextDynamicRenderItem.of(
  final Flut5TextDynamicEntry _entry, {
  final double? maxHeight,

  /// When non-null, the shader is built against the full text block bounds at
  /// draw time rather than using the pre-baked shader in [fillPaint].
  final Gradient? fillGradient,

  /// When non-null, the shader is built against the full text block bounds at
  /// draw time rather than using the pre-baked shader in [strokePaint].
  final Gradient? strokeGradient,
}) extends Flut5RenderItem {
  TextDynamicRenderItem({
    required String text,
    required double x,
    required double y,
    double? maxWidth,
    double? maxHeight,
    required String fontFamily,
    required double fontSize,
    required FontWeight fontWeight,
    required FontStyle fontStyle,
    required TextAlign textAlign,
    required double? textLeading,
    double? letterSpacing,
    Paint? fillPaint,
    Paint? strokePaint,
    Gradient? fillGradient,
    Gradient? strokeGradient,
    Flut5ShadowSpec? shadow,
    List<FontVariation>? fontVariations,
    String fontVariationKey = '',
  }) : this.of(
         Flut5TextDynamicEntry(
           text,
           x,
           y,
           Flut5GlyphFont(
             family: fontFamily,
             size: fontSize,
             weight: fontWeight,
             style: fontStyle,
             variations: fontVariations,
             variationKey: fontVariationKey,
           ),
           textAlign,
           maxWidth,
           textLeading,
           letterSpacing,
           fillPaint,
           strokePaint,
           fillPaint?.color.toARGB32() ?? 0,
           strokePaint?.color.toARGB32() ?? 0,
           strokePaint?.strokeWidth ?? 0,
           shadow,
           1,
           0,
           0,
           0,
           1,
         ),
         maxHeight: maxHeight,
         fillGradient: fillGradient,
         strokeGradient: strokeGradient,
       );

  String get text => _entry.text;
  double get x => _entry.x + _entry.foldDx;
  double get y => _entry.y + _entry.foldDy;
  double? get maxWidth => _entry.maxWidth;
  String get fontFamily => _entry.font.family;
  double get fontSize => _entry.font.size;
  FontWeight get fontWeight => _entry.font.weight;
  FontStyle get fontStyle => _entry.font.style;

  /// Active variable-font axes for rasterization, or `null` when default.
  List<FontVariation>? get fontVariations => _entry.fontVariations;

  /// Canonical cache-key string for [fontVariations] (`''` when unused).
  String get fontVariationKey => _entry.fontVariationKey;
  TextAlign get textAlign => _entry.textAlign;
  double? get textLeading => _entry.textLeading;
  double? get letterSpacing => _entry.letterSpacing;
  Paint? get fillPaint => _entry.fillPaint;
  Paint? get strokePaint => _entry.strokePaint;
  double get foldScale => _entry.foldScale;

  /// Drop shadow drawn beneath the text, or `null` for none.
  Flut5ShadowSpec? get shadow => _entry.shadow;

  /// Whether nothing but solid colours and a shadow is asked for, as a batch
  /// draws it too.
  bool get _isPlain =>
      maxHeight == null &&
      fillGradient == null &&
      strokeGradient == null &&
      (fillPaint == null || Flut5GlyphAtlasBlitter.isPlainPaint(fillPaint!)) &&
      (strokePaint == null ||
          Flut5GlyphAtlasBlitter.isPlainPaint(strokePaint!));

  /// The laid-out text block, as sizes a scroll-mode container. Memoized —
  /// items are immutable once queued. See [Flut5RenderItem.bounds].
  @override
  late final Rect? bounds = _computeBounds();

  Rect _computeBounds() {
    final block = _entry.layoutBounds();
    final height = maxHeight;
    if (height == null) return block;
    return Rect.fromLTRB(
      block.left,
      block.top,
      block.right,
      block.top + height,
    );
  }

  /// Everything this text can paint: its block grown by what glyphs reach
  /// past it, its stroke, and its shadow.
  @override
  late final Rect? inkBounds = flut5TextInkBox(
    bounds!,
    fontSize,
    _entry.strokeWidth,
    shadow,
  );

  @override
  Flut5SoftSubject? get softSubject {
    if (!_isPlain ||
        shadow != null ||
        _entry.strokePass != Flut5LetterPass.outline ||
        text.isEmpty ||
        flut5HasColorEmoji(text)) {
      return null;
    }
    final look = Flut5SoftText.lookOf(
      text,
      _entry.font,
      bounds!,
      align: textAlign,
      maxWidth: maxWidth,
      leading: textLeading,
      letterSpacing: letterSpacing,
      isStatic: false,
    );
    return Flut5SoftSubject.of(look, inkBounds!, fillPaint, strokePaint, (
      fill,
      stroke,
    ) {
      final text = TextDynamicRenderItem.of(_entry.painted(fill, stroke));
      return (canvas) => Flut5SoftText.drawOnSheet(() => text.execute(canvas));
    });
  }

  /// The same text without its outline.
  TextDynamicRenderItem get filledOnly => TextDynamicRenderItem.of(
    _entry.filledOnly,
    maxHeight: maxHeight,
    fillGradient: fillGradient,
  );

  /// Only [pass] of the text's outline, drawn with [stroke] instead. A gradient
  /// goes with it.
  TextDynamicRenderItem outlined(
    Paint stroke, {
    int pass = Flut5LetterPass.outline,
  }) => TextDynamicRenderItem.of(
    _entry.outlined(stroke, pass: pass),
    maxHeight: maxHeight,
    strokeGradient: strokeGradient,
  );

  @override
  bool get keepsCanvasTransform => true;

  @override
  bool get isFromSharpImage => true;

  @override
  int addToMesh(Flut5ShapeMesh mesh) =>
      _isPlain && text.isNotEmpty && mesh.isWorthAdding(text.length)
      ? mesh.canvas.record(this)
      : 0;

  @override
  void execute(Canvas canvas) {
    if (text.isEmpty) return;
    if (_isPlain) {
      Flut5GlyphAtlasBlitter.instance.drawEntry(canvas, _entry);
    } else {
      _LineByLinePainter(canvas, this, _entry).paint();
    }
  }
}

/// Draws an item's text one line at a time, with the layers, the clip and the
/// paints of its own that it needs in between.
final class _LineByLinePainter(
  final Canvas _canvas,
  final TextDynamicRenderItem _item,
  final Flut5TextDynamicEntry _entry,
) {
  /// Gradient overlay paint. Its `shader` and `blendMode` are set per draw.
  static final Paint _gradientOverlayPaint = Paint();

  /// Layer paint used for `saveLayer` in the gradient path. Carries the
  /// user's blend/maskFilter/imageFilter so they behave identically to the
  /// solid-color path.
  static final Paint _layerPaint = Paint();

  /// Bounded shader cache — avoids recreating gradient shaders when multiple
  /// gradient text items draw each frame with stable bounds.
  static const int _shaderCacheCap = 64;
  static final Map<(Gradient, Rect), ui.Shader> _shaderCache = {};

  static ui.Shader _shaderFor(Gradient gradient, Rect bounds) {
    final key = (gradient, bounds);
    final cached = _shaderCache[key];
    if (cached != null) return cached;
    if (_shaderCache.length >= _shaderCacheCap) _shaderCache.clear();
    return _shaderCache[key] = Flut5WideGamut.shaderOf(gradient, bounds);
  }

  final Flut5GlyphAtlasBlitter _blitter = Flut5GlyphAtlasBlitter.instance;
  final List<Flut5TextLine> _lines = _entry.lines;
  final double _lineHeight = _entry.lineHeight;
  late final double _rasterScale;

  /// What is painted of each line, from the bottom up.
  late final List<_TextPass> _passes = [
    if (_item.strokePaint case final paint?)
      _TextPass(
        _entry.strokePass,
        paint.strokeWidth,
        paint,
        _item.strokeGradient,
      ),
    if (_item.fillPaint case final paint?)
      _TextPass(0, 0, paint, _item.fillGradient),
  ];

  // The box a gradient without one of its own spans: that of the text's ink.
  // Only its size goes into the shader, so text that moves keeps it.
  Rect? _gradientBounds;
  double _gradientLeft = 0;

  /// The top of each line, added up line by line as in every other text
  /// route, so that they all round to the same pixels.
  late final Float64List _tops = _addUpTops();

  Float64List _addUpTops() {
    final tops = Float64List(_lines.length);
    var top = _item.y;
    for (var l = 0; l < tops.length; l++) {
      tops[l] = top;
      top += _lineHeight;
    }
    return tops;
  }

  void paint() {
    if (_lines.isEmpty) return;
    _rasterScale = _blitter.beginLines(_canvas, _entry.font, _entry.spacing);
    final maxHeight = _item.maxHeight;
    if (_item.fillGradient != null || _item.strokeGradient != null) {
      _measureGradient();
    } else if (maxHeight == null && _entry.shadow == null) {
      _blitter.countStyles(_entry);
    }
    if (maxHeight != null) {
      _canvas.save();
      _canvas.clipRect(
        Rect.fromLTWH(
          _item.x,
          _item.y,
          _item.maxWidth ?? double.infinity,
          maxHeight,
        ),
      );
    }
    final lineCount = _linesThatFit();
    _queueShadows(lineCount);
    if (_passes.length == 1 && _passes.single.isGradient) {
      // With nothing painted between its lines, one layer holds them all.
      _drawGradient(_passes.single, 0, lineCount);
    } else {
      _drawPasses(lineCount);
    }
    _blitter.flush(_canvas);
    if (maxHeight != null) _canvas.restore();
  }

  /// How many lines fit into the item's `maxHeight`.
  int _linesThatFit() {
    final maxHeight = _item.maxHeight;
    if (maxHeight == null) return _lines.length;
    final top = _item.y;
    for (var l = 0; l < _lines.length; l++) {
      if (_tops[l] - top + _lineHeight > maxHeight) return l;
    }
    return _lines.length;
  }

  /// Queues the shadow of every line. They go beneath all of the text, so a
  /// lower line's blurred shadow can never land on top of the previous line,
  /// as in static text and CSS. An outline on its own casts an outlined one.
  void _queueShadows(int lineCount) {
    final shadow = _entry.shadow;
    if (shadow == null) return;
    final isOutline = _entry.fillPaint == null && _entry.strokePaint != null;
    final style = isOutline ? 1 : 0;
    final strokeWidth = isOutline ? _entry.strokeWidth : 0.0;
    for (var l = 0; l < lineCount; l++) {
      final line = _lines[l];
      final x = _startOf(line), y = _tops[l];
      _blitter.drawShadow(_canvas, line, x, y, style, strokeWidth, shadow);
    }
  }

  /// Draws each line's outline and then its letters, line after line, so
  /// lines that overlap stack the way they are read.
  void _drawPasses(int lineCount) {
    for (var l = 0; l < lineCount; l++) {
      final line = _lines[l];
      for (final pass in _passes) {
        if (pass.isGradient) {
          _drawGradient(pass, l, l + 1);
        } else {
          _blitter.drawLine(
            _canvas,
            line,
            _startOf(line),
            _tops[l],
            pass.style,
            pass.strokeWidth,
            pass.paint,
          );
        }
      }
    }
  }

  /// Draws lines [start] up to [end] of [pass] in a layer: their glyphs as a
  /// mask, then the gradient into it.
  void _drawGradient(_TextPass pass, int start, int end) {
    Rect? ink;
    for (var l = start; l < end; l++) {
      final line = _lines[l];
      if (line.glyphs.isEmpty) continue;
      final box = _inkOf(
        line,
        pass.style,
        pass.strokeWidth,
      ).shift(Offset(_startOf(line), _tops[l]));
      ink = ink == null ? box : ink.expandToInclude(box);
    }
    if (ink == null) return;

    _blitter.flush(_canvas);
    final paint = pass.paint;
    final layer = ink.inflate(_layerPad);
    _layerPaint
      ..colorFilter = paint.colorFilter
      ..blendMode = paint.blendMode
      ..maskFilter = paint.maskFilter
      ..imageFilter = paint.imageFilter;
    _canvas.saveLayer(layer, _layerPaint);
    for (var l = start; l < end; l++) {
      final line = _lines[l];
      final x = _startOf(line), y = _tops[l];
      _blitter.drawMask(_canvas, line, x, y, pass.style, pass.strokeWidth);
    }
    _blitter.flush(_canvas);

    final gradient = pass.gradient;
    _gradientOverlayPaint.blendMode = ui.BlendMode.srcIn;
    if (gradient != null) {
      _gradientOverlayPaint.shader = _shaderFor(gradient, _gradientBounds!);
      _canvas.save();
      _canvas.translate(_gradientLeft, _item.y);
      _canvas.drawRect(
        layer.shift(Offset(-_gradientLeft, -_item.y)),
        _gradientOverlayPaint,
      );
      _canvas.restore();
    } else {
      _gradientOverlayPaint.shader = paint.shader;
      _canvas.drawRect(layer, _gradientOverlayPaint);
    }
    _canvas.restore();
  }

  /// How far a layer has to reach past the text's box for its ink.
  late final double _layerPad =
      _entry.font.size * Flut5TextCache.verticalInkReach +
      (_entry.strokePaint?.strokeWidth ?? 0) * 2 +
      2;

  double _startOf(Flut5TextLine line) => _entry.startXOf(line) + _entry.foldDx;

  void _measureGradient() {
    Rect? box;
    for (final line in _lines) {
      if (!line.hasChars) continue;
      Rect? ink;
      if (_item.fillGradient != null) ink = _inkOf(line, 0, 0);
      final strokePaint = _item.strokePaint;
      if (_item.strokeGradient != null && strokePaint != null) {
        final outline = _inkOf(line, 1, strokePaint.strokeWidth);
        ink = ink == null ? outline : ink.expandToInclude(outline);
      }
      ink ??= Rect.fromLTWH(0, 0, _widthOf(line), _lineHeight);
      ink = ink.shift(Offset(_startOf(line), 0));
      box = box == null ? ink : box.expandToInclude(ink);
    }
    if (box == null) return;
    _gradientLeft = box.left;
    _gradientBounds = Rect.fromLTWH(
      0,
      0,
      box.width,
      _lineHeight * _lines.length,
    );
  }

  double _widthOf(Flut5TextLine line) => line.widthWithSpacing(_entry.spacing);

  /// The box of [line] from its pen's start, grown by the glyphs that reach
  /// past its sides.
  Rect _inkOf(Flut5TextLine line, int style, double strokeWidth) {
    final cache = Flut5TextCache.instance;
    final font = _entry.font;
    final spacing = _entry.spacing;
    var left = 0.0;
    var right = _widthOf(line);
    for (var i = 0; i < line.glyphs.length; i++) {
      final raster = cache.lineGlyph(
        line,
        i,
        font,
        style,
        strokeWidth,
        0,
        _rasterScale,
      );
      final glyphLeft = line.offsetWithSpacing(i, spacing) - raster.leftPad;
      final glyphRight = glyphLeft + raster.drawWidth;
      if (glyphLeft < left) left = glyphLeft;
      if (glyphRight > right) right = glyphRight;
    }
    return Rect.fromLTWH(left, 0, right - left, _lineHeight);
  }
}

/// The letters of a text, or their outline, and what colours them.
final class _TextPass(
  final int style,
  final double strokeWidth,
  final Paint paint,

  /// The gradient to fit to the text, when [paint] has no shader for it.
  final Gradient? gradient,
) {
  bool get isGradient => paint.shader != null || gradient != null;
}
