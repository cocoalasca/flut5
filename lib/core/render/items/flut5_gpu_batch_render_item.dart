import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../flut5_gpu_sdf_atlas.dart';
import '../flut5_render_item.dart';

/// Executes a GPU-batched vertex chunk produced when `gpuBatchDraw(true)` is
/// active, collapsing thousands of varied-color 2D primitives into one
/// `Canvas.drawVertices` call per blend-mode run.
class Flut5GpuBatchRenderItem(
  final ui.Vertices vertices,
  final BlendMode blendMode, {
  @override final Rect? bounds,
}) extends Flut5RenderItem {
  @override
  Rect? get inkBounds => bounds;

  @override
  void execute(Canvas canvas) {
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      Flut5GpuSdfAtlas.paintFor(blendMode),
    );
  }
}
