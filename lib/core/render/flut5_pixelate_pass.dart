import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_dither.dart';
import 'flut5_palettes.dart';
import 'flut5_picture_images.dart';
import 'flut5_scope_pass.dart';
import 'flut5_shaders.dart';
import 'items/flut5_pixelate_render_item.dart';

/// One open pixelate scope during a replay.
///
/// Its pixels are the blocks: [canvas] maps the scope's local coordinates to
/// logical pixels, then divides by the block size, so block (i, j) covers
/// logical `[i·size, (i+1)·size) × [j·size, (j+1)·size)` whatever transform is
/// active. [end] draws that back over the logical canvas rect with
/// nearest-neighbour sampling, so each block stays one flat colour.
///
/// The blocks become an image, or a layer that a filter scales up. A browser
/// reads the pixels of such an image back from the GPU and uploads them again,
/// which takes 0.7 to 3 ms: as much as drawing a thousand shapes. A layer stays
/// where it is. But its pixels are those of the canvas, so that must lie exactly
/// on them. Only a palette or a dither always needs the image: its shader has to
/// look at the blocks.
///
/// A degenerate scope (empty canvas, or a transform that collapses the plane)
/// passes its items straight through to the parent canvas.
class Flut5PixelatePass(
  final PixelateBeginRenderItem _scope,
  super.parent,
  super._logicalAround,
  super.ratioAround,
  final Flut5Palettes _palettes, {

  /// Whether [parent] lies on its pixels: the logical origin is where four of
  /// them meet, and it isn't turned.
  required final bool _liesOnPixels,

  /// What the scope paints, in its own coordinates: the pass then covers only
  /// the blocks under it. `null` covers the whole canvas.
  required Rect? contentBounds,
}) extends Flut5ScopePass {
  this : super(pixelSize: _scope.blockSize) {
    final cols = (_scope.width / pixelSize).ceil();
    final rows = (_scope.height / pixelSize).ceil();
    if (cols < 1 || rows < 1 || !hasPlane) return;
    // The grid stays anchored to the canvas origin: a cropped pass is the
    // same blocks, with fewer of them, moved by a whole number of pixels.
    var firstCol = 0, firstRow = 0, lastCol = cols, lastRow = rows;
    final painted = contentBounds == null ? null : cellsOf(contentBounds);
    if (painted != null) {
      firstCol = math.max(0, painted.left.floor() - 1);
      firstRow = math.max(0, painted.top.floor() - 1);
      lastCol = math.min(cols, painted.right.ceil() + 1);
      lastRow = math.min(rows, painted.bottom.ceil() + 1);
      if (_scope.dither != null) {
        // The pattern stays anchored too, or it would crawl under what moves.
        firstCol -= firstCol % Flut5Dither.period;
        firstRow -= firstRow % Flut5Dither.period;
      }
      if (firstCol >= lastCol || firstRow >= lastRow) {
        // Nothing lands on the canvas: one empty block will do.
        firstCol = firstRow = 0;
        lastCol = lastRow = 1;
      }
    }
    _firstCol = firstCol;
    _firstRow = firstRow;
    _cols = lastCol - firstCol;
    _rows = lastRow - firstRow;
    startPicture(column: firstCol, row: firstRow);
  }

  /// Blocks of fewer pixels than this are not worth a layer.
  static const double _leastPixelsPerBlock = 2;

  late final bool _mayBeLayer =
      _liesOnPixels && pixelsPerPixel >= _leastPixelsPerBlock;

  late final int _firstCol;
  late final int _firstRow;
  late final int _cols;
  late final int _rows;

  /// The blocks in their own picture or image.
  Rect get _cells => Rect.fromLTWH(0, 0, _cols.toDouble(), _rows.toDouble());

  @override
  void end() {
    final picture = endPicture();
    if (picture == null) return;
    final palette = _scope.palette, dither = _scope.dither;
    if (palette == null && dither == null) {
      _drawBlocks(picture);
    } else if (!Flut5Shaders.isLoading ||
        (dither != null ? Flut5Shaders.dither : Flut5Shaders.palette) != null) {
      _drawRecoloured(picture);
    }
    // Otherwise the shader isn't ready yet: draw nothing rather than the
    // unmatched colours. The canvas draws every frame, so the scope appears
    // once it lands.
    picture.dispose();
  }

  void _drawRecoloured(ui.Picture picture) {
    final (width, height) = Flut5PictureImages.roomySize(_cols, _rows);
    final blocks = Flut5PictureImages.make(picture, width, height);
    final dither = _scope.dither;
    final colours = dither != null
        ? _palettes.dithering(blocks, width, height, dither)
        : _palettes.snapping(blocks, width, height, _scope.palette!);
    if (colours == null) {
      _drawImage(blocks);
    } else {
      // Runs at one pixel per block, so it costs a few thousand shader runs,
      // not a screenful.
      final recoloured = Flut5ScopePass.pictureOf(
        (canvas) => canvas.drawRect(_cells, Paint()..shader = colours),
      );
      _palettes.releaseBlocks(blocks);
      _drawBlocks(recoloured);
      recoloured.dispose();
    }
    // The recorded frame keeps its own reference to the pixels.
    blocks.dispose();
  }

  /// Draws [picture], with a pixel per block, at full size.
  void _drawBlocks(ui.Picture picture) {
    if (_mayBeLayer) {
      drawInLayer(
        picture,
        Paint()
          ..imageFilter = Flut5ScopePass.filterFor(
            pixelsPerPixel,
            () => ui.ImageFilter.matrix(
              Matrix4.diagonal3Values(
                pixelsPerPixel,
                pixelsPerPixel,
                1,
              ).storage,
              filterQuality: FilterQuality.none,
            ),
          ),
        bounds: _cells.translate(_firstCol.toDouble(), _firstRow.toDouble()),
        column: _firstCol,
        row: _firstRow,
      );
      return;
    }
    // There may be empty blocks after the last column and row.
    final (width, height) = Flut5PictureImages.roomySize(_cols, _rows);
    final blocks = Flut5PictureImages.make(picture, width, height);
    _drawImage(blocks);
    blocks.dispose();
  }

  static final Paint _blockPaint = Paint()..filterQuality = FilterQuality.none;

  void _drawImage(ui.Image blocks) {
    placeLogically();
    parent
      ..drawImageRect(
        blocks,
        _cells,
        Rect.fromLTWH(
          _firstCol * pixelSize,
          _firstRow * pixelSize,
          _cols * pixelSize,
          _rows * pixelSize,
        ),
        _blockPaint,
      )
      ..restore();
  }
}
